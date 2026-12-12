-- GPL-3.0-or-later. One UFC page owner and one numeric-entry transaction.
local Nav = dofile(LockOn_Options.script_path .. "Systems/Nav_Entry.lua")
local NavTime = dofile(LockOn_Options.script_path .. "Systems/Nav_Marks_Time.lua")
local Transaction = dofile(LockOn_Options.script_path .. "Systems/Entry_Transaction.lua")
local COM = dofile(LockOn_Options.script_path .. "Systems/COM_UFC.lua")
local Presentation = dofile(LockOn_Options.script_path .. "Systems/UFC_Presentation.lua")
local CNI = dofile(LockOn_Options.script_path .. "Systems/CNI_Preload.lua")
local Functions = dofile(LockOn_Options.script_path .. "Systems/CNI_Functions.lua")
local Commands = dofile(LockOn_Options.script_path .. "Systems/Nav_Commands.lua")
local M = {}
-- The SMS program page owns the STORES and PP keypad pages (open and close gate).
function M.sms_program_available(get)
    return get("F22_SMS_PROGRAM_PAGE") > 0.5 and get("F22_SMS_LABEL") > 0 and get("HUD_AG_SUBMODE") ~= 1
end
local ap_off_fields =
    { "F22_AP_ACTIVE", "F22_AP_AT", "F22_AP_ROLL_MODE", "F22_AP_PITCH_MODE", "F22_AP_OVERRIDE", "F22_AP_NAV_OVERRIDE" }
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e9)

local function ap_all_off(get)
    for _, key in ipairs(ap_off_fields) do
        if get(key) ~= 0 then
            return false
        end
    end
    return true
end

-- Set true to log every UFC open/submit/accept/reject/timeout to dcs.log (F22_UFC).
M.trace = false

-- latitude (optional): function returning ownship latitude in degrees, used
-- only for the true-heading-reference advisory.
function M.new(get, put, send, latitude)
    local s = { page = "", entry = nil, pending = nil, status = "", clock = 0, point = nil }
    -- IFF transponder/interrogator selections, backup mode and the F22_CNI_* summary.
    s.cni = Functions.new(get, put, latitude)
    local function cni_changed() s.cni:update(s.clock, true) end
    local function transponder_on()
        if get("F22_IFF_RESPONDER_REQUESTED") ~= 1 then
            send("RWR_SYSTEM", 11130, 1)
            send("RWR_SYSTEM", 11130, 0)
        end
    end
    local presentation = Presentation.new(get)
    -- Scratch and row strings are written only when they change.
    local written = {}
    local row_keys = {}
    for i = 1, 5 do row_keys[i] = "F22_UFC_ROW_" .. i end
    local function put_text(key, value)
        if written[key] ~= value then
            written[key] = value
            put(key, value)
        end
    end
    local channels = {}
    for owner, lane in pairs({
        FLIGHT_GUIDANCE = "GUIDANCE",
        ALTITUDE_SYSTEM = "ALT",
        NAV_SYSTEM = "NAV",
        WEAPON_SYSTEM = "STORES",
        PILOT_WARNING_SYSTEM = "WARN",
    }) do
        channels[owner] = Transaction.channel(lane, get, put)
    end
    local function trace(event, option, detail)
        if M.trace and log and log.write then
            log.write(
                "F22_UFC",
                log.INFO,
                event .. " page=" .. s.page .. " option=" .. tostring(option or 0) .. " " .. tostring(detail or "")
            )
        end
    end
    local function text(read, k, default)
        local v = read(k)
        return type(v) == "string" and v ~= "" and v or (default or "--")
    end
    -- The second (display value) argument is positional only; callers here and
    -- in COM_UFC pass it, the label already carries the value.
    local function number(label, _value, commit, maximum, begin, on_digit, on_erase)
        return {
            label = label,
            kind = "number",
            commit = commit,
            maximum = maximum or 6,
            begin = begin,
            digit = on_digit,
            erase = on_erase,
        }
    end
    local function action(label, fn)
        return { label = label, kind = "action", run = fn }
    end
    local function integer(b, lo, hi)
        local v = tonumber(b)
        if not finite(v) or v % 1 ~= 0 or v < lo or v > hi then
            return nil, "RANGE " .. lo .. "-" .. hi
        end
        return v
    end
    local function request(owner, c, v, read)
        return channels[owner]:submit(send, owner, c, v, read)
    end
    local function equal(k, v, tolerance)
        return function()
            return math.abs(get(k) - v) < (tolerance or 0.01)
        end
    end
    function s:cancel()
        if self.pending and self.pending.cancel then
            self.pending.cancel()
        end
        if self.page == "STORES" and (self.entry or self.pending) then
            send("WEAPON_SYSTEM", 10980, 1)
        end
        self.entry = nil
        self.pending = nil
        self.status = ""
        self.ap_off_sequence = nil
    end
    function s:request_action(owner, command, value)
        local pending, error = request(owner, command, value, function()
            return true
        end)
        if pending then
            self.pending = pending
            pending.started = self.clock
            self.status = "REQUESTED"
        else
            self.status = error or "OWNER REJECTED"
        end
    end
    function s:load_point()
        self.point_wait = nil
        local prefix=self.plan_entry and 'F22_PLAN_FIX_' or 'F22_NAV_FIX_'
        self.point = Nav.new(
            self.plan_entry and get('F22_PLAN_FIX_ID') or get("HUD_WP_INDEX"),
            get(prefix..'LAT'), get(prefix..'LON'), get(prefix..'ALT_FT'), get(prefix..'GEO_VALID')>.5
        )
        self.point_source = self.plan_entry and get('F22_PLAN_FIX_ID') or get("HUD_WP_INDEX")
        self.point_bank=self.plan_entry and get('F22_PLAN_PREVIEW') or 0
        self.route_generation = get("F22_MISSION_ROUTE_GENERATION")
    end
    function s:load_mission()
        self.mission_station = get("F22_SMS_TARGET_STATION")
        self.mission_generation = get("F22_SMS_MISSION_GENERATION")
        self.mission_revision = get("F22_SMS_MISSION_REVISION")
        self.mission = Nav.new(get("F22_SMS_MISSION_SLOT"), get("F22_SMS_MISSION_LAT"),
            get("F22_SMS_MISSION_LON"), get("F22_SMS_MISSION_ELEV_FT"), get("F22_SMS_MISSION_GEO_VALID") == 1)
    end
    function s:save_mission()
        local p = self.mission
        if not p:ready() or not (p.valid or p.elevation_entered) then
            self.status = "ENTER LAT LON ELEV"
            return
        end
        for name, value in pairs({STATION=self.mission_station, SLOT=p.id, GENERATION=self.mission_generation,
            REVISION=self.mission_revision, LAT=p.lat, LON=p.lon, ELEV_FT=p.alt}) do
            put("F22_PP_ENTRY_" .. name, value)
        end
        local revision = self.mission_revision
        local pending, error = request("WEAPON_SYSTEM", 11125, p.id, function()
            return get("F22_SMS_MISSION_REVISION") > revision and get("F22_SMS_MISSION_GEO_VALID") == 1
                and math.abs(get("F22_SMS_MISSION_LAT") - p.lat) < 1e-7
                and math.abs(get("F22_SMS_MISSION_LON") - p.lon) < 1e-7
                and math.abs(get("F22_SMS_MISSION_ELEV_FT") - p.alt) < .01
        end)
        if pending then
            self.pending = pending
            pending.started = self.clock
            pending.accept = function() self:load_mission() end
            self.status = "SAVING"
        else self.status = error or "SAVE REJECTED" end
    end
    function s:open(page, force)
        if page=='STPT' then self.plan_entry=self.page=='PLAN EDIT' end
        local same = self.page == page
        self:cancel()
        self.point_wait = nil
        self.page = same and not force and "" or page
        trace("OPEN")
        -- Pages without rows explain themselves on the scratchpad.
        if self.page == "DVR" then
            self.status = "DVR UNAVAILABLE"
        elseif self.page == "HUD" then
            self.status = "USE DISPLAY CONTROLS"
        end
        if self.page == "COM1" or self.page == "COM2" or self.page == "COM3" then
            -- COM3 is the receive-only monitor: opening it changes the tuning
            -- target, never the transmit selection (COM_Controller).
            self.com_index = tonumber(self.page:sub(4))
            send("COM_SYSTEM", 11460, self.com_index)
        end
        if self.page == "PP" then self:load_mission() end
        if self.page == "STPT" then
            self:load_point()
        elseif self.page == "WPT" then
            self:option(1)
        end
        if self.page == "STORES" then
            self.store = get("F22_SMS_SELECTED_INDEX")
            self.profile = get("F22_SMS_PROFILE")
        end
        self:update(0)
    end
    function s:point_commit(field, buffer)
        local p = self.point
        p.field = field
        p.buffer = buffer
        local old = p.id
        if not p:accept() then
            return nil, p.error
        end
        if field == 1 and p.id ~= old then
            p.valid = false
            p.lat_entered = false
            p.lon_entered = false
        end
        if p:ready() then
            put("F22_ENTRY_NAV_ID", p.id)
            put("F22_ENTRY_NAV_LAT", p.lat)
            put("F22_ENTRY_NAV_LON", p.lon)
            put("F22_ENTRY_NAV_ALT_FT", p.alt)
            put('F22_ENTRY_NAV_BANK',self.point_bank or 0)
            local id, lat, lon, alt = p.id, p.lat, p.lon, p.alt
            local pending, error = request("NAV_SYSTEM", 10839, 1, function()
                return get("F22_NAV_EDIT_ACK_ID") == id
                    and math.abs(get("F22_NAV_EDIT_ACK_LAT") - lat) < 1e-8
                    and math.abs(get("F22_NAV_EDIT_ACK_LON") - lon) < 1e-8
                    and math.abs(get("F22_NAV_EDIT_ACK_ALT_FT") - alt) < 0.01
            end)
            if pending then
                pending.accept = function()
                    self.point_source = id
                    self.point.valid = true
                    self.route_generation=get('F22_MISSION_ROUTE_GENERATION')
                end
            end
            return pending, error
        else
            self.status = "NEED LAT/LON"
        end
        return true
    end
    function s.ap_mode(_self, command)
        _self.ap_off_sequence = nil
        _self.status = ""
        send("FLIGHT_GUIDANCE", command, 1)
    end
    function s:ap_off()
        self:cancel()
        self.ap_off_sequence = get("F22_AP_OFF_SEQUENCE")
        self.ap_off_started = self.clock
        self.status = "AP / AT OFF REQUESTED"
        send("FLIGHT_GUIDANCE", 10953, 1)
    end
    function s:ap_off_update()
        if self.ap_off_sequence == nil then
            -- Another input owner can select a mode after this request completed.
            -- A past acknowledgement must never describe that new active state as OFF.
            if self.status == "AP / AT OFF" and not ap_all_off(get) then
                self.status = ""
            end
            return
        end
        local sequence = get("F22_AP_OFF_SEQUENCE")
        local off = finite(sequence) and sequence > 0 and sequence ~= self.ap_off_sequence and ap_all_off(get)
        if off then
            self.ap_off_sequence = nil
            self.status = "AP / AT OFF"
        elseif self.clock - self.ap_off_started > 1 then
            self.ap_off_sequence = nil
            self.status = "AP OFF NOT CONFIRMED"
        end
    end
    function s:rows(read)
        read = read or get
        local page = self.page
        local rows = {}
        if page == 'NAV' or page=='ILS SETUP' or page=='TCN SETUP' then
            rows[1] = number(string.format("TCN %03d", read("F22_TCN_CHANNEL")), read("F22_TCN_CHANNEL"), function(b)
                local v = tonumber(b)
                if not CNI.tacan_channel_valid(v) then
                    return nil, "RANGE 1-126"
                end
                return request("FLIGHT_GUIDANCE", 10946, v, equal("F22_TCN_CHANNEL", v))
            end, 3)
            rows[2] = number(string.format("ILS %.2f", read("F22_ILS_FREQ_KHZ") / 1000), 0, function(b)
                local v = tonumber(b)
                if #b == 5 then
                    v = v and v * 10
                end
                if (#b ~= 5 and #b ~= 6) or not CNI.ils_khz_valid(v) then
                    return nil, "ILS FORMAT"
                end
                return request("FLIGHT_GUIDANCE", 10947, v, equal("F22_ILS_FREQ_KHZ", v))
            end, 6)
            local ils_entry=page~='TCN SETUP'
            local tcn_entry=page=='TCN SETUP'
            rows[3] = number(text(read, ils_entry and 'F22_ILS_COURSE_TEXT' or tcn_entry and 'F22_TCN_COURSE_TEXT' or 'F22_NAV_CRS_TEXT', 'SET COURSE'), 0, function(b)
                local v, e = integer(b, 0, 359)
                if not v then
                    return nil, e
                end
                return request('FLIGHT_GUIDANCE',ils_entry and 11855 or tcn_entry and 11856 or 10949,v,
                    equal(ils_entry and 'F22_ILS_COURSE' or tcn_entry and 'F22_TCN_COURSE' or 'F22_NAV_COURSE',v))
            end, 3)
            rows[4] = action(read("F22_TCN_BAND") > 0.5 and "BAND Y" or "BAND X", function()
                send("FLIGHT_GUIDANCE", 10935, 1)
            end)
            if page=='NAV' then
                rows[5]=action("MORE",function() self:open("NAV OPTIONS",true) end)
            else
                rows[5]=action("TCN " .. (({"OFF","REC","T/R","A/A REC","A/A T/R"})[read("F22_TCN_MODE")+1] or "--"),
                    function() send("FLIGHT_GUIDANCE",10936,1) end)
            end
        elseif page == "NAV OPTIONS" then
            rows[1]=action("NAV SETUP",function() self:open("NAV SETUP",true) end)
            rows[2]=action("FUEL",function() self:open("FUEL",true) end)
            rows[3]=action("TCN MODE / CRS",function() self:open("TCN SETUP",true) end)
            rows[4]=action("MARK / TIME",function() self:open("MARK/TIME",true) end)
            rows[5]=action("RTN",function() self:open("NAV",true) end)
        elseif page == "FUEL" then
            local pounds_per_kg=2.20462262
            for i,name in ipairs({"JOKER","BINGO"}) do
                local key="F22_"..name.."_KG_REQUEST"
                rows[i]=number(string.format("%s %.0f LB",name,read(key)*pounds_per_kg),0,function(buffer)
                    local lb,message=integer(buffer,0,26455)
                    if not lb then return nil,message end
                    local kg=lb/pounds_per_kg
                    if name=="JOKER" then
                        send("PILOT_WARNING_SYSTEM",10999,kg)
                    else
                        send(nil,11714,kg-get(key))
                    end
                    return {read=equal(key,kg,.5)}
                end,5)
            end
            rows[3]={label=text(read,"F22_NAV_HOME_TEXT","HOME UNSET"),kind="read"}
            rows[4]={label=text(read,"F22_NAV_HOME_FUEL",""),kind="read"}
            rows[5]=action("RTN",function() self:open("NAV OPTIONS",true) end)
        elseif page == "NAV SETUP" then
            -- Heading reference for HUD, SFG and nav bearings (F22_NAV_REFERENCE).
            -- TRUE is advised north of 70N / south of 60S (CNI_Functions).
            rows[1] = action(read("F22_NAV_REFERENCE") > 0.5
                and (read("F22_CNI_TRUE_ADVISED") == 1 and "HDG MAG - SEL TRUE" or "HDG REF MAG")
                or "HDG REF TRUE", function()
                send("FLIGHT_GUIDANCE", 10939, 1)
            end)
            rows[2] = action(read("F22_GPS_AID") > 0.5 and "GPS AID ON" or "GPS AID OFF", function()
                send("FLIGHT_GUIDANCE", 10940, 1)
            end)
            rows[3] = action("GINS 1/2 SOURCES", function()
                self:open("GINS REFERENCES", true)
            end)
            rows[4] = action(text(read, "F22_INS_STATUS_TEXT"), function()
                self:open("NAV QUALITY", true)
            end)
            rows[5] = action("RTN", function()
                self:open("NAV OPTIONS", true)
            end)
        elseif page == "GINS REFERENCES" then
            for index, role in ipairs({ "NAV", "HUD", "SFG" }) do
                local name = role
                local command = 11849 + index
                local selected = read("F22_GINS_" .. name .. "_SOURCE")
                rows[index] = action(name .. " GINS " .. selected, function()
                    self:request_action("FLIGHT_GUIDANCE", command, selected == 1 and 2 or 1)
                end)
            end
            rows[4] = action("ALIGN NAV GINS " .. read("F22_GINS_NAV_SOURCE"), function()
                self:open("GINS ALIGN", true)
            end)
            rows[5] = action("RTN", function()
                self:open("NAV SETUP", true)
            end)
        elseif page == "GINS ALIGN" then
            for index, label in ipairs({ "NORMAL EST 480 SEC", "RETAINED EST 90 SEC", "TRAINING EST 30 SEC" }) do
                local kind = index - 1
                rows[index] = action(label, function()
                    self:request_action("FLIGHT_GUIDANCE", 11853, kind)
                end)
            end
            rows[4] = {
                label = read("F22_GINS_COMMAND_RESULT") == 2 and text(read, "F22_GINS_COMMAND_STATUS")
                    or text(read, "F22_GINS_NAV_STATUS"),
                kind = "read",
            }
            rows[5] = action("RTN", function()
                self:open("GINS REFERENCES", true)
            end)
        elseif page == "NAV QUALITY" then
            local valid = read("F22_INS_ESTIMATE_VALID") > 0.5
            local coasting = read("F22_INS_COASTING") > 0.5
            rows[1] = {
                label = valid and (coasting and "POS INS COAST" or "POS GPS SIM AID") or "POSITION UNAVAILABLE",
                kind = "read",
            }
            rows[2] = {
                label = valid and string.format("UNC %.0fM %.2fDEG",
                    read("F22_INS_POSITION_UNCERTAINTY_M"), read("F22_INS_HEADING_UNCERTAINTY_DEG")) or "UNC --",
                kind = "read",
            }
            local gps_age = read("F22_GPS_OBSERVATION_AGE")
            local gps_label = read("F22_GPS_OBSERVATION_VALID") > 0.5 and "GPS SIM AVAILABLE" or "GPS SIM LOST"
            if gps_label == "GPS SIM LOST" and gps_age >= 0 then
                gps_label = string.format("GPS SIM LOST %.0f S", gps_age)
            end
            rows[3] = { label = gps_label, kind = "read" }
            local age = read("F22_INS_LAST_FIX_AGE")
            rows[4] = {
                label = valid and age >= 0 and string.format("FIX GPS SIM %.0f MIN", age / 60) or "LAST FIX --",
                kind = "read",
            }
            rows[5] = action("RTN", function()
                self:open("NAV SETUP", true)
            end)
        elseif page == 'FLIGHT PLAN' then
            rows[1]=action(text(read,'F22_PLAN_PREVIEW_TEXT'),function() self:request_action('NAV_SYSTEM',12001,1) end)
            rows[2]=action('REVIEW PLAN',function() self:open('PLAN REVIEW',true) end)
            rows[3]=action('ACTIVATE PLAN',function() self:request_action('NAV_SYSTEM',12003,1) end)
            rows[4]=action('EDIT PLAN',function() self:open('PLAN EDIT',true) end)
            rows[5]=action('COPY / MAP',function() self:open('PLAN COPY',true) end)
        elseif page=='PLAN COPY' then
            rows[1]={label='REPLACE '..text(read,'F22_PLAN_PREVIEW_TEXT'),kind='read'}
            rows[2]=action('COPY ACTIVE HERE',function() self:request_action('NAV_SYSTEM',12002,1) end)
            rows[3]=action(text(read,'F22_NAV_MAP_TEXT'),function() self:request_action('NAV_SYSTEM',12011,1) end)
            rows[4]=action(read('F22_NAV_TERRAIN_SELECTED')==1 and 'TERRAIN ON' or 'TERRAIN OFF',function()
                self:request_action('NAV_SYSTEM',12036,1)
            end)
            rows[5]=action('SAVED PLANS / RTN',function() self:open('PLAN LIBRARY',true) end)
        elseif page=='PLAN LIBRARY' then
            rows[1]={label=text(read,'F22_NAV_STORAGE_TEXT'),kind='read'}
            rows[2]=action('SAVE THREE PLANS',function() self:request_action('NAV_SYSTEM',12037,1) end)
            rows[3]=action('LOAD SAVED PLANS',function() self:open('PLAN LOAD',true) end)
            rows[5]=action('RTN',function() self:open('FLIGHT PLAN',true) end)
        elseif page=='PLAN LOAD' then
            rows[1]={label='REPLACE ALL PLANS',kind='read'}
            rows[2]={label='ACTIVATE PRIMARY',kind='read'}
            rows[3]=action('CONFIRM LOAD',function() self:request_action('NAV_SYSTEM',12038,1) end)
            rows[5]=action('RTN',function() self:open('PLAN LIBRARY',true) end)
        elseif page=='PLAN REVIEW' then
            for i=1,4 do rows[i]={label=text(read,'F22_PLAN_REVIEW_'..i,''),kind='read'} end
            rows[5]=action('RTN / DCS SCROLL',function() self:open('FLIGHT PLAN',true) end)
        elseif page=='PLAN EDIT' then
            rows[1]=number(text(read,'F22_PLAN_FIX_TEXT'),0,function(b)
                local v,e=integer(b,2,256);if not v then return nil,e end
                return request('NAV_SYSTEM',12009,v,equal('F22_PLAN_FIX_ID',v))
            end,3)
            rows[2]=action('COORDS / ELEV',function() self:open('STPT',true) end)
            rows[3]=action('LEG ALT / ORDER',function() self:open('PLAN LEG',true) end)
            rows[4]=action('INSERT AFTER FIX',function() self:request_action('NAV_SYSTEM',12004,1) end)
            rows[5]=action('DELETE / UNDO',function() self:open('PLAN CHANGE',true) end)
        elseif page=='PLAN LEG' then
            rows[1]=number(text(read,'F22_PLAN_ALT_TEXT'),0,function(b)
                local v,e=integer(b,0,60000);if not v then return nil,e end
                return request('NAV_SYSTEM',12007,v)
            end,5)
            rows[2]=number('MOVE TO SEQUENCE #',0,function(b)
                local v,e=integer(b,1,255);if not v then return nil,e end
                return request('NAV_SYSTEM',12006,v,equal('F22_PLAN_FIX_INDEX',v))
            end,3)
            rows[3]=action(read('F22_PLAN_FLYOVER')==1 and 'FLY OVER' or 'FLY BY',function()
                self:request_action('NAV_SYSTEM',12010,1)
            end)
            rows[4]=action('APPROACH FIXES',function() self:open('PROCEDURE',true) end)
            rows[5]=action('RTN',function() self:open('PLAN EDIT',true) end)
        elseif page=='PLAN CHANGE' then
            rows[1]={label=text(read,'F22_PLAN_FIX_TEXT'),kind='read'}
            rows[2]=action('DELETE THIS FIX',function() self:request_action('NAV_SYSTEM',12005,1) end)
            rows[3]=action('UNDO LAST EDIT',function() self:request_action('NAV_SYSTEM',12008,1) end)
            rows[4]=action('RTN TO EDIT',function() self:open('PLAN EDIT',true) end)
            rows[5]=action('FLIGHT PLANS',function() self:open('FLIGHT PLAN',true) end)
        elseif page=='PROCEDURE' then
            for i,role in ipairs({'IAF','FAF','MAP'})do
                local key,command=role,12014+i
                rows[i]=number(string.format('%s W%03d',key,read('F22_PLAN_PROCEDURE_'..key)),0,function(b)
                    local v,e=integer(b,2,256);if not v then return nil,e end
                    return request('NAV_SYSTEM',command,v,equal('F22_PLAN_PROCEDURE_'..key,v))
                end,3)
            end
            rows[4]=action('REVIEW / ACTIVATE',function() self:open('PROCEDURE REVIEW',true) end)
            rows[5]=action('PLAN '..text(read,'F22_PLAN_PREVIEW_NAME'),function() self:request_action('NAV_SYSTEM',12001,1) end)
        elseif page=='PROCEDURE REVIEW' then
            rows[1]={label=text(read,'F22_PLAN_PROCEDURE_TEXT'),kind='read'}
            rows[2]={label='PLAN '..text(read,'F22_PLAN_PREVIEW_NAME'),kind='read'}
            rows[3]=action('REVIEW ROUTE',function() self:open('PLAN EDIT',true) end)
            rows[4]=action('ACTIVATE AT IAF',function() self:request_action('NAV_SYSTEM',12018,1) end)
            rows[5]=action('RTN',function() self:open('PROCEDURE',true) end)
        elseif page=='PROCEDURE CONTROL' then
            rows[1]={label=read('F22_RECOVERY_GO_AROUND')==1 and read('F22_PROCEDURE_ACTIVE')~=1
                and 'GO AROUND - MANUAL' or text(read,'F22_PROCEDURE_TEXT'),kind='read'}
            rows[2]=action(read('F22_PROCEDURE_ACTIVE')==1 and 'GO MISSED VIA MAP' or 'GO AROUND',
                function() self:request_action('NAV_SYSTEM',12019,1) end)
            rows[3]=action('CANCEL PROCEDURE',function() self:request_action('NAV_SYSTEM',12020,1) end)
            rows[4]=action('PLAN / FIX ROLES',function() self:open('PROCEDURE',true) end)
            rows[5]=action('APPROACH',function() self:open('RECOVERY',true) end)
        elseif page=='TIMER' then
            rows[1]=action(text(read,'F22_NAV_TIMER_TEXT'),function() self:request_action('NAV_SYSTEM',12012,1) end)
            rows[2]=number('COUNTDOWN MMSS / 0=ET',0,function(b)
                local v,e=integer(b,0,9959);if not v then return nil,e end
                if v%100>59 then return nil,'MMSS' end
                return request('NAV_SYSTEM',12014,math.floor(v/100)*60+v%100)
            end,4)
            rows[3]=action('RESET TIMER',function() self:request_action('NAV_SYSTEM',12013,1) end)
            rows[4]={label=text(read,'F22_NAV_LOCAL_TIME_TEXT'),kind='read'}
            rows[5]=action('MARKPOINT / TIME',function() self:open('MARK/TIME',true) end)
        elseif page=='APPROACH TOOLS' then
            rows[1]=action('HOLD / DME ARC',function() self:open('MANEUVER',true) end)
            rows[2]=action('APPROACH TIMER',function() self:open('TIMER',true) end)
            rows[3]=action('LANDING ESTIMATE',function() self:open('LANDING ESTIMATE',true) end)
            rows[4]=action('PROCEDURE / MISSED',function() self:open('PROCEDURE CONTROL',true) end)
            rows[5]=action('APPROACH',function() self:open('RECOVERY',true) end)
        elseif page=='LANDING ESTIMATE' then
            rows[1]={label=text(read,'F22_LDG_SPEED_TEXT'),kind='read'}
            rows[2]={label=text(read,'F22_LDG_PERF_TEXT'),kind='read'}
            rows[3]={label=text(read,'F22_LDG_MARGIN_TEXT'),kind='read'}
            rows[4]=action('WEATHER / SURFACE',function() self:open('LANDING CONDITIONS',true) end)
            rows[5]=action('RTN',function() self:open('APPROACH TOOLS',true) end)
        elseif page=='LANDING CONDITIONS' then
            rows[1]=number(string.format('TEMP %.0f C',read('F22_LDG_TEMPERATURE')),0,function(b)
                local v,e=integer(b,0,self.negative_temperature and 50 or 60);if not v then return nil,e end
                return request('NAV_SYSTEM',12032,self.negative_temperature and -v or v)
            end,2,function() self.negative_temperature=read('F22_LDG_TEMPERATURE')<0 end)
            rows[2]=number(string.format('WIND FROM %03dT',read('F22_LDG_DIRECTION')),0,function(b)
                local v,e=integer(b,0,359);if not v then return nil,e end
                return request('NAV_SYSTEM',12034,v)
            end,3)
            rows[3]=number(string.format('WIND %.0f KT',read('F22_LDG_WIND')),0,function(b)
                local v,e=integer(b,0,100);if not v then return nil,e end
                return request('NAV_SYSTEM',12033,v)
            end,3)
            rows[4]=action(({'DRY','WET','ICY'})[read('F22_LDG_CONDITION')+1] or 'DRY',function()
                self:request_action('NAV_SYSTEM',12035,(read('F22_LDG_CONDITION')+1)%3)
            end)
            rows[5]=action('RESULTS',function() self:open('LANDING ESTIMATE',true) end)
            if self.entry and self.entry.option==1 then
                rows[5]=action(self.negative_temperature and 'TEMP NEG' or 'TEMP POS',function()
                    self.negative_temperature=not self.negative_temperature
                end)
            end
        elseif page=='MANEUVER' then
            rows[1]={label=text(read,'F22_MANEUVER_TEXT'),kind='read'}
            rows[2]=action('HOLD AT SELECTED FIX',function() self:open('HOLD SETUP',true) end)
            rows[3]=action('TACAN DME ARC',function() self:open('ARC SETUP',true) end)
            rows[4]=action('CANCEL MANEUVER',function() self:request_action('NAV_SYSTEM',12028,1) end)
            rows[5]=action('RTN',function() self:open('APPROACH TOOLS',true) end)
        elseif page=='HOLD SETUP' then
            rows[1]=number(string.format('INBOUND %03d TRUE',read('F22_MANEUVER_COURSE')),0,function(b)
                local v,e=integer(b,0,359);if not v then return nil,e end
                return request('NAV_SYSTEM',12023,v)
            end,3)
            rows[2]=number(string.format('OUTBOUND %.0f SEC',read('F22_MANEUVER_SECONDS')),0,function(b)
                local v,e=integer(b,30,240);if not v then return nil,e end
                return request('NAV_SYSTEM',12024,v)
            end,3)
            rows[3]=action(read('F22_MANEUVER_RIGHT')==1 and 'RIGHT TURNS' or 'LEFT TURNS',function() self:request_action('NAV_SYSTEM',12025,1) end)
            rows[4]=action(read('F22_MANEUVER_KIND')==1 and 'EXIT HOLD AT FIX' or 'ARM HOLD - FLY ENTRY',function()
                self:request_action('NAV_SYSTEM',read('F22_MANEUVER_KIND')==1 and 12027 or 12026,1)
            end)
            rows[5]=action('RTN',function() self:open('MANEUVER',true) end)
        elseif page=='ARC SETUP' then
            rows[1]=number(string.format('RADIUS %.1f NM / TENTHS',read('F22_MANEUVER_RADIUS')),0,function(b)
                local v,e=integer(b,10,500);if not v then return nil,e end
                return request('NAV_SYSTEM',12029,v)
            end,3)
            rows[2]=number(string.format('END RADIAL %03d TRUE',read('F22_MANEUVER_RADIAL')),0,function(b)
                local v,e=integer(b,0,359);if not v then return nil,e end
                return request('NAV_SYSTEM',12030,v)
            end,3)
            rows[3]=action(read('F22_MANEUVER_RIGHT')==1 and 'CLOCKWISE' or 'COUNTERCLOCKWISE',function() self:request_action('NAV_SYSTEM',12025,1) end)
            rows[4]=action('ACTIVATE TCN ARC',function() self:request_action('NAV_SYSTEM',12031,1) end)
            rows[5]=action('RTN',function() self:open('MANEUVER',true) end)
        elseif page == "MARK/TIME" then
            -- "Markpoint" is the public name; the nav owner still publishes "MARK n ...".
            rows[1] = action("CAPTURE MARKPOINT", function()
                self:request_action("NAV_SYSTEM", 11810, 1)
            end)
            local mark_text = text(read, "F22_NAV_MARK_TEXT", "MARK 1 EMPTY"):gsub("^MARK ", "MARKPOINT ")
            rows[2] = number(mark_text, 0, function(buffer)
                local value, error = integer(buffer, 1, 9)
                if not value then
                    return nil, error
                end
                return request("NAV_SYSTEM", 11811, value, equal("F22_NAV_MARK_SLOT", value))
            end, 1)
            rows[3] = action("DIRECT TO MARKPOINT", function()
                self:request_action("NAV_SYSTEM", 11812, 1)
            end)
            rows[4] = action("ARRIVAL / UTC", function()
                self:open("TIME", true)
            end)
            rows[5] = action("RTN", function()
                self:open("NAV SETUP", true)
            end)
        elseif page == "TIME" then
            for index, item in ipairs({
                { "F22_NAV_CLOCK_TEXT", 11813, "F22_NAV_CLOCK_INPUT" },
                { "F22_NAV_ARRIVAL_TEXT", 11814, "F22_NAV_ARRIVAL_INPUT" },
            }) do
                local spec = item
                rows[index] = number(text(read, spec[1]), 0, function(buffer)
                    local value = tonumber(buffer)
                    if #buffer ~= 6 or not NavTime.seconds(value) then
                        return nil, "HHMMSS"
                    end
                    return request("NAV_SYSTEM", spec[2], value, equal(spec[3], value))
                end, 6)
            end
            rows[3] = number(text(read, "F22_NAV_TIMING_DEST_TEXT", "DEST --"), 0, function(buffer)
                local value, error = integer(buffer, 1, 256)
                if not value then
                    return nil, error
                end
                return request("NAV_SYSTEM", 11815, value, equal("F22_NAV_TIMING_DESTINATION", value))
            end, 3)
            rows[4] = action(read("F22_NAV_ARRIVAL_DAY") > 0.5 and "DAY +1" or "DAY +0", function()
                self:request_action("NAV_SYSTEM", 11816, 1 - read("F22_NAV_ARRIVAL_DAY"))
            end)
            rows[5] = action("ELAPSED / COUNTDOWN", function()
                self:open("TIMER", true)
            end)
        elseif page == "HEADING" then
            rows[1] = number(text(read, "F22_AP_HDG_TEXT", "HDG ---"), 0, function(b)
                local v, e = integer(b, 0, 359)
                if not v then
                    return nil, e
                end
                local reference = read("F22_NAV_REFERENCE")
                if reference ~= 0 and reference ~= 1 then return nil, "HDG REF INVALID" end
                return request("FLIGHT_GUIDANCE", reference == 1 and Transaction.magnetic_heading or 11010, v, function()
                    local committed = read("F22_ENTRY_GUIDANCE_ACK_VALUE")
                    return finite(committed) and math.abs((read("F22_AP_HEADING") - committed + 180) % 360 - 180) < 0.1
                end)
            end, 3)
        elseif page == "PP" then
            local p = self.mission
            rows[1] = {label=string.format("STN %02d PP %d",self.mission_station+1,p.id),kind="read"}
            local labels = { [2] = "LAT " .. ((p.valid or p.lat_entered) and Nav.coord(p.lat, true, p.south) or "--"),
                [3] = "LON " .. ((p.valid or p.lon_entered) and Nav.coord(p.lon, false, p.west) or "--"),
                [4] = (p.valid or p.elevation_entered) and string.format("MSL %.0f FT", p.alt) or "MSL -- FT" }
            for i = 2, 4 do
                local field = i
                rows[i] = number(labels[i], 0, function(buffer)
                    p.field, p.buffer = field, buffer
                    if not p:accept() then return nil, p.error end
                    if field == 4 then p.elevation_entered = true end
                    self.status = "DRAFT - SAVE TO STORE"
                    return true
                end, ({[2]=7, [3]=8, [4]=6})[i])
            end
            rows[5] = action("SAVE WGS84/MSL", function() self:save_mission() end)
            if self.entry and self.entry.option == 4 then
                rows[5] = action(p.below_sea and "ELEV NEG" or "ELEV POS", function() p.below_sea = not p.below_sea end)
            elseif self.entry and (self.entry.option == 2 or self.entry.option == 3) then
                local lat = self.entry.option == 2
                rows[5] = action(lat and (p.south and "HEMI S" or "HEMI N") or (p.west and "HEMI W" or "HEMI E"), function()
                    if lat then p.south = not p.south else p.west = not p.west end
                end)
            end
        elseif page == "WPT" then
            local id=read("F22_NAV_ROUTE_WPT_ID")
            rows[1]=number(id>0 and string.format("DIRECT WPT %03d",id) or "DIRECT WPT",0,function(buffer)
                local value,message=integer(buffer,1,256)
                if not value then return nil,message end
                return request("NAV_SYSTEM",Commands.direct_waypoint,value,equal("F22_NAV_ROUTE_WPT_ID",value))
            end,3)
            rows[2]=action("EDIT WPT",function() self:open("STPT",true) end)
            rows[3]=action("FLIGHT PLAN",function() self:open("FLIGHT PLAN",true) end)
        elseif page == "STPT" then
            local p = self.point
            rows[5]=action('FLIGHT PLAN',function() self:open('PLAN EDIT',true) end)
            local labels = {
                string.format("WPT %03d", p.id),
                "LAT " .. Nav.coord(p.lat, true, p.south),
                "LON " .. Nav.coord(p.lon, false, p.west),
                string.format("ELEV %.0f FT", p.alt),
            }
            if not p.valid and not p.lat_entered then
                labels[2] = "LAT --"
            end
            if not p.valid and not p.lon_entered then
                labels[3] = "LON --"
            end
            for i = 1, 4 do
                local field = i
                rows[i] = number(labels[i], 0, function(b)
                    return self:point_commit(field, b)
                end, ({ 3, 7, 8, 6 })[i])
            end
            if self.entry and self.entry.option == 4 then
                rows[5] = action(p.below_sea and "ELEV NEG" or "ELEV POS", function()
                    p.below_sea = not p.below_sea
                end)
            end
            if self.entry and (self.entry.option == 2 or self.entry.option == 3) then
                local latitude = self.entry.option == 2
                rows[5] = action(
                    latitude and (p.south and "HEMI S" or "HEMI N") or (p.west and "HEMI W" or "HEMI E"),
                    function()
                        if latitude then
                            p.south = not p.south
                        else
                            p.west = not p.west
                        end
                    end
                )
            end
        elseif page == "ALT" then
            local hpa = read("F22_ALT_UNITS") > 0.5
            local pressure = read("F22_ALT_PRESSURE_MMHG")
            rows[1] = number(
                hpa and string.format("BARO %.0f HPA", pressure / 0.750061683)
                    or string.format("BARO %.2f IN", pressure / 25.4),
                0,
                function(b)
                    local v = tonumber(b)
                    local mm = v and v * (hpa and 0.750061683 or 0.254)
                    if not mm or not hpa and #b ~= 4 or mm < 650 or mm > 820 then
                        return nil, "BARO RANGE"
                    end
                    return request("ALTITUDE_SYSTEM", 11024, mm, equal("F22_ALT_PRESSURE_MMHG", mm, 0.02))
                end,
                5
            )
            for i, spec in ipairs({
                { "AGCAS FLOOR", "F22_ALT_BARO_FLOOR", 11025, 25000 },
                { "AGL FLOOR", "F22_ALT_RADAR_FLOOR", 11026, 5000 },
            }) do
                local d = spec
                rows[i + 1] = number(string.format("%s %.0f", d[1], read(d[2])), 0, function(b)
                    local v, e = integer(b, 0, d[4])
                    if not v then
                        return nil, e
                    end
                    return request("ALTITUDE_SYSTEM", d[3], v, equal(d[2], v))
                end, 5)
            end
            rows[4] = action(hpa and "UNIT HPA" or "UNIT INHG", function()
                send("ALTITUDE_SYSTEM", 11023, 1)
            end)
            rows[5] = action(read("F22_ALT_STD") > 0.5 and "STD" or "QNH", function()
                send("ALTITUDE_SYSTEM", 11020, 1)
            end)
        elseif page == "ALT DISPLAY" then
            local selected = read("F22_ALT_SELECTION")
            rows[1] = action("HUD " .. (({ "BARO", "RDR", "STBY" })[selected + 1] or "--"), function()
                self:request_action("ALTITUDE_SYSTEM", 11027, (selected + 1) % 3)
            end)
            rows[2] = number(string.format("MINIMA %.0f FT", read("F22_ALT_MINIMA_FT")), 0, function(buffer)
                local value, error = integer(buffer, 0, 25000)
                if not value then
                    return nil, error
                end
                return request("ALTITUDE_SYSTEM", 11028, value, equal("F22_ALT_MINIMA_FT", value))
            end, 5)
            rows[3] = action(read("F22_ALT_MINIMA_SOURCE") == 1 and "MINIMA BARO" or "MINIMA RDR", function()
                self:request_action("ALTITUDE_SYSTEM", 11029, 1 - read("F22_ALT_MINIMA_SOURCE"))
            end)
            rows[4] = action(
                read("F22_ALT_LOW_DISABLED") == 1 and "RDR LOW DISABLED" or "DISABLE CURRENT RDR LOW",
                function()
                    self:request_action("PILOT_WARNING_SYSTEM", 11035, 1)
                end
            )
            rows[5] = action("APPROACH", function()
                self:open("RECOVERY", true)
            end)
        elseif page == "RECOVERY" then
            rows[1] = action('ILS / TACAN TUNE',function()self:open('ILS SETUP',true)end)
            rows[2] = action('PROCEDURE / MISSED',function() self:open('PROCEDURE CONTROL',true) end)
            rows[3] = action('ALTIMETER / MINIMA',function()self:open('ALT DISPLAY',true)end)
            rows[4] = action('NAV AUDIO / IDENT',function() self:open('NAV AUDIO',true) end)
            rows[5] = action('APPROACH SETUP',function() self:open('APPROACH SETUP',true) end)
        elseif page=='NAV AUDIO' then
            rows[1] = action('IDENT '..(({'OFF','TCN','ILS'})[read('F22_NAV_IDENT_MONITOR')+1] or 'OFF'),function()
                self:request_action('FLIGHT_GUIDANCE',11038,(read('F22_NAV_IDENT_MONITOR')+1)%3)
            end)
            rows[2]=number(string.format('VOLUME %.0f PCT',read('F22_NAV_IDENT_VOLUME')*100),0,function(b)
                local v,e=integer(b,0,100);if not v then return nil,e end
                return request('FLIGHT_GUIDANCE',11040,v/100,equal('F22_NAV_IDENT_VOLUME',v/100))
            end,3)
            rows[3]={label=text(read,'F22_ILS_MARKER_TEXT','MARKER --'),kind='read'}
            rows[4]={label=read('F22_NAV_IDENT_READY')==1 and read('F22_NAV_IDENT_VOLUME_READY')==1 and 'AUDIO READY' or 'AUDIO UNAVAILABLE',kind='read'}
            rows[5]=action('RTN',function() self:open('RECOVERY',true) end)
        elseif page=='APPROACH SETUP' then
            rows[1]=number(text(read,'F22_NAV_CRS_TEXT'),0,function(b)
                local v,e=integer(b,0,359);if not v then return nil,e end
                return request('FLIGHT_GUIDANCE',10949,v,equal('F22_NAV_COURSE',v))
            end,3)
            rows[2]=number(string.format('PATH %.1f DEG',read('F22_APPROACH_SLOPE_DEG')),0,function(b)
                local v,e=integer(b,20,60);if not v then return nil,e end
                return request('FLIGHT_GUIDANCE',11039,v/10,equal('F22_APPROACH_SLOPE_DEG',v/10))
            end,2)
            rows[3]=action('ALTIMETER / MINIMA',function() self:open('ALT DISPLAY',true) end)
            rows[4]=action('ILS / RADIO SETUP',function() self:open('ILS SETUP',true) end)
            rows[5]=action('APPROACH TOOLS',function()
                self:open('APPROACH TOOLS',true)
            end)
        elseif page == "AP" then
            local active = read("F22_AP_ACTIVE") > 0.5
            local roll = read("F22_AP_ROLL_MODE")
            local pitch = read("F22_AP_PITCH_MODE")
            for i, d in ipairs({
                { "ATTH", 10951, active and (roll == 1 or pitch == 1) },
                { "HSEL", 10954, active and roll == 2 },
                { "BALT", 10950, active and pitch == 2 },
                { "RALT", 10960, active and pitch == 3 },
                { "NAV CPL", 10955, active and roll == 3 },
            }) do
                local item = d
                rows[i] = action((item[3] and ":" or "") .. item[1], function()
                    self:ap_mode(item[2])
                end)
            end
        elseif page == "STORES" then
            local spacing = read("F22_SMS_INTERVAL_MODE") > 0.5
            for i, d in ipairs({
                { "QTY", "F22_SMS_QUANTITY", 10975, 2 },
                { "MULT", "F22_SMS_PAIR", 10990, 2 },
                {
                    spacing and "INT FT" or "INT MS",
                    spacing and "F22_SMS_SPACING_FT" or "F22_SMS_INTERVAL_MS",
                    spacing and 10985 or 10976,
                    5,
                },
            }) do
                local item = d
                rows[i] = number(
                    string.format("%s %.0f", item[1], read(item[2])),
                    0,
                    function()
                        local wanted = tonumber(self.entry.buffer)
                        local pending, error = request("WEAPON_SYSTEM", 10979, wanted, function()
                            return read("F22_SMS_ENTRY_FIELD") == 0 and equal(item[2], wanted)()
                        end)
                        if not pending then
                            return nil, error
                        end
                        local owner_error = pending.error
                        pending.error = function()
                            if read("F22_SMS_ENTRY_ERROR") > 0 then
                                return text(read, "F22_SMS_ENTRY_ERROR_TEXT", "CHECK VALUE")
                            end
                            return owner_error()
                        end
                        return pending
                    end,
                    item[4],
                    function()
                        send("WEAPON_SYSTEM", item[3], 1)
                    end,
                    function(digit)
                        send("WEAPON_SYSTEM", 10977, digit)
                    end,
                    function()
                        send("WEAPON_SYSTEM", 10978, 1)
                    end
                )
            end
            rows[4] = action(spacing and "UNIT FT" or "UNIT MS", function()
                send("WEAPON_SYSTEM", 10980, 1)
                send("WEAPON_SYSTEM", 10983, 1)
            end)
        elseif page == "IFF" then
            -- Transponder. The Mode 3/A code and mode selections are cockpit
            -- states (CNI_Functions); only XPDR on/off reaches the host service.
            local cni = self.cni
            rows[1] = number(string.format("M3A %04d", read("F22_CNI_SQUAWK")), 0, function(b)
                if #b ~= 4 or not cni:set_code(tonumber(b)) then
                    return nil, "4 DIGITS 0-7"
                end
                cni_changed()
                return true
            end, 4)
            rows[2] = action(read("F22_CNI_MODE_C") == 1 and "MODE C ON" or "MODE C OFF", function()
                cni:toggle_mode_c()
                cni_changed()
            end)
            rows[3] = action(read("F22_CNI_IFF_EMERG") == 1 and ":EMERG 7700 C" or "EMERG", function()
                if cni:toggle_emergency() then transponder_on() end
                cni_changed()
            end)
            rows[4] = action("NORDO 7600 C", function()
                cni:radio_failure()
                transponder_on()
                cni_changed()
            end)
            rows[5] = action(read("F22_IFF_RESPONDER_REQUESTED") ~= 1 and "XPDR STBY"
                or read("F22_IFF_RESPONDER_READY") == 1 and "XPDR ON " .. text(read, "F22_CNI_IFF_TEXT", "")
                or read("F22_IFF_RESPONDER_HOST_READY") == 1 and "XPDR ON WAIT" or "XPDR ON UNAV", function()
                send("RWR_SYSTEM", 11130, 1)
                send("RWR_SYSTEM", 11130, 0)
            end)
        elseif page == "IFF MODES" then
            local cni = self.cni
            for index, mode in ipairs(Functions.modes) do
                local name = mode
                local label = name .. (read("F22_CNI_IFF_" .. name) == 1 and " ON" or " OFF")
                if name == "M5" and read("F22_CNI_BACKUP") == 1 then label = "M5 BACKUP N/A" end
                rows[index] = action(label, function()
                    cni:toggle(name)
                    cni_changed()
                end)
            end
        elseif page == "IFFI" then
            -- Interrogator: the radar interrogation owner (Radar_IFF) reads
            -- F22_CNI_IFFI_INHIBIT; AUTO/SCAN/LOS are its existing commands.
            rows[1] = action(read("F22_RADAR_IFF_AUTO") > 0.5 and "AUTO ON" or "AUTO OFF", function()
                send("RADAR_COMPUTER", 10631, 1)
            end)
            rows[2] = action("SCAN IFF", function()
                -- iff_scan (Radar_Commands.lua); 10619 is the A/G INTL key in A/G master mode.
                send("RADAR_COMPUTER", 10665, 1)
            end)
            rows[3] = action("LOS IFF", function()
                send("RADAR_COMPUTER", 10625, 1)
            end)
            rows[4] = action(text(read, "F22_CNI_IFFI_TEXT", "INTG --"), function()
                self.cni:cycle_interrogator()
                cni_changed()
            end)
            rows[5] = { label = read("F22_CNI_BACKUP") == 1 and "IFFI BACKUP N/A"
                or read("F22_CNI_IFFI_INHIBIT") == 1 and "IFFI STBY"
                or read("F22_RADAR_IFF_UNAVAILABLE") == 1 and "IFFI UNAV"
                or read("F22_RADAR_IFF_ON") == 1 and "IFFI ACTIVE" or "IFFI READY", kind = "read" }
        elseif page == "OTHR" then
            rows[1] = action("AUDIO", function()
                self:open("AUDIO", true)
            end)
            rows[2] = action("KNEEBOARD", function()
                send(nil, 1587, 1)
            end)
            if read("WoW") > 0.5 then
                rows[3] = action("GROUND SERVICES", function()
                    send(nil, 1560, 1)
                end)
            end
            rows[4] = action("COCKPIT PREFS", function()
                self:open("PREFS", true)
            end)
            rows[5] = action("IFF", function()
                self:open("IFF", true)
            end)
        elseif page == "AUDIO" then
            rows[1] = action(read("F22_PILOT_AUDIO_MUTED") > 0.5 and "VOICE OFF" or "VOICE ON", function()
                send("PILOT_WARNING_SYSTEM", 11004, 1)
            end)
            rows[2] = number(string.format("VOLUME %.0f", read("F22_PILOT_AUDIO_VOLUME") * 100), 0, function(b)
                local v, e = integer(b, 0, 100)
                if not v then
                    return nil, e
                end
                if v % 10 ~= 0 then
                    return nil, "STEP 10"
                end
                local difference = math.floor(v / 10 - read("F22_PILOT_AUDIO_VOLUME") * 10 + 0.5)
                for i = 1, math.abs(difference) do
                    -- send() appends the release for PILOT_WARNING_SYSTEM.
                    send("PILOT_WARNING_SYSTEM", difference > 0 and 11002 or 11003, 1)
                end
                return { read = equal("F22_PILOT_AUDIO_VOLUME", v / 100, 0.01) }
            end, 3)
            rows[3] = action("VOICE TEST", function()
                send("PILOT_WARNING_SYSTEM", 11001, 1)
            end)
            rows[5] = action("RTN", function()
                self:open("OTHR", true)
            end)
        elseif page == "PREFS" then
            for i, label in ipairs({ "CANOPY TINT", "FLOOD COLOR", "VISOR", "PHOTO", "WINDOW CLING" }) do
                local index = i
                rows[i] = action(label, function()
                    if read("WoW") > 0.5 then
                        send("PMFD_SYSTEM", 11320 + index, 1) -- PMFD_System prefs_first = 11321
                    else
                        self.status = "GROUND ONLY"
                    end
                end)
            end
        elseif page == "COM1" or page == "COM2" or page == "COM3" or page == "COM SETUP" or page == "COM MENU"
            or page == "COM MODE" then
            return COM.rows(self, read, send, action, number, integer, put)
        end
        return rows
    end
    function s:option(n)
        if self.pending then
            return
        end
        local row = self:rows()[n]
        if not row or row.kind == "read" then
            return
        end
        if row.kind == "number" then
            if self.entry and self.entry.option == n then
                if self.entry.buffer == "" then
                    return
                end
                trace("SUBMIT", n, self.entry.buffer)
                local result, error = row.commit(self.entry.buffer)
                if not result then
                    self.entry.error = error or "CHECK VALUE"
                    trace("REJECT", n, self.entry.error)
                elseif type(result) == "table" then
                    self.pending = result
                    self.pending.started = self.clock
                else
                    self.entry = nil
                    self.status = self.status ~= "" and self.status or "ENTERED"
                    trace("ACCEPT", n)
                end
            else
                self:cancel()
                self.entry = { option = n, buffer = "", row = row, error = "" }
                if row.begin then
                    row.begin()
                end
            end
        else
            -- Hemisphere is an explicit modifier of the selected coordinate draft.
            local hemisphere = (self.page == "STPT" or self.page == "PP" or self.page=='LANDING CONDITIONS') and n == 5 and self.entry ~= nil
            if not hemisphere then
                self:cancel()
            end
            row.run()
        end
        self:update(0)
    end
    function s:digit(d)
        if self.pending or not self.entry then
            return
        end
        local e = self.entry
        if #e.buffer >= (e.row.maximum or 6) then
            e.error = "MAX " .. e.row.maximum .. " DIGITS"
            return
        end
        e.buffer = e.buffer .. d
        e.error = ""
        if e.row.digit then
            e.row.digit(d)
        end
        self:update(0)
    end
    function s:erase(all)
        if self.pending or not self.entry then
            return
        end
        local e = self.entry
        local count = all and #e.buffer or math.min(1, #e.buffer)
        for i = 1, count do
            if e.row.erase then
                e.row.erase()
            end
        end
        e.buffer = all and "" or e.buffer:sub(1, -2)
        e.error = ""
        self:update(0)
    end
    function s:page_step(direction)
        if self.entry or self.pending then
            return
        end
        if self.page=='PLAN REVIEW' then self:request_action('NAV_SYSTEM',direction>0 and 12021 or 12022,1) end
        if self.page == "PP" then
            self:cancel(); self:load_mission(); self.status = "DRAFT DISCARDED"
        end
        if self.page == "NAV" or self.page == "NAV OPTIONS" then
            self:open(self.page == "NAV" and "NAV OPTIONS" or "NAV", true)
        end
        if self.page == "ALT" or self.page == "ALT DISPLAY" then
            self:open(self.page == "ALT" and "ALT DISPLAY" or "ALT", true)
        end
        local iff = ({ IFF = 1, ["IFF MODES"] = 2, IFFI = 3 })[self.page]
        if iff then
            self:open(({ "IFF", "IFF MODES", "IFFI" })[(iff - 1 + (direction > 0 and 1 or -1)) % 3 + 1], true)
        elseif self.page == "COM1" or self.page == "COM2" or self.page == "COM3" then
            self:open("COM MODE", true) -- com_index is kept; COM MODE returns to it
        elseif self.page == "COM MODE" then
            self:open("COM" .. (self.com_index or 1), true)
        end
    end
    function s:update(dt)
        self.clock = self.clock + (dt or 0.006)
        self.cni:update(self.clock)
        if get("MAIN_POWER") < 0.5 then
            self:cancel()
            self.page = ""
        end
        if
            self.page == "STORES"
            and (
                not M.sms_program_available(get)
                or self.store ~= get("F22_SMS_SELECTED_INDEX")
                or self.profile ~= get("F22_SMS_PROFILE")
            )
        then
            self:cancel()
            self.page = ""
        end
        if self.page == "PP" then
            if not M.sms_program_available(get) or get("F22_SMS_PP_AVAILABLE")~=1 or get("F22_SMS_SERVICE_ACTIVE") == 1 then
                self:cancel(); self.page = ""
            elseif self.mission_station ~= get("F22_SMS_TARGET_STATION")
                or self.mission_generation ~= get("F22_SMS_MISSION_GENERATION")
                or self.mission.id ~= get("F22_SMS_MISSION_SLOT")
                or (not self.pending and self.mission_revision ~= get("F22_SMS_MISSION_REVISION")) then
                self:cancel(); self:load_mission(); self.status = "MISSION RELOADED"
            end
        end
        if self.page == "STPT" and ((self.route_generation ~= get("F22_MISSION_ROUTE_GENERATION")
            and (not self.pending or not self.pending.read()))
            or self.plan_entry and self.point_bank~=get('F22_PLAN_PREVIEW')) then
            self:cancel()
            self:load_point()
            self.status = "ROUTE RELOADED"
        end
        if
            self.page == "STPT"
            and not self.entry
            and not self.pending
            and (self.plan_entry and get('F22_PLAN_FIX_ID') or get("HUD_WP_INDEX")) ~= self.point_source
            and not (self.point and not self.point.valid)
        then
            self:load_point()
        end
        if self.pending then
            local p = self.pending
            local error = p.error and p.error()
            if error then
                trace("REJECT", self.entry and self.entry.option, error)
                if p.cancel then
                    p.cancel()
                end
                self.pending = nil
                if self.entry then
                    self.entry.error = error
                else
                    self.status = error
                end
            elseif p.read() then
                trace("ACCEPT", self.entry and self.entry.option)
                if p.accept then
                    p.accept()
                end
                if p.cancel then
                    p.cancel()
                end
                self.pending = nil
                self.entry = nil
                self.status = "ENTERED"
            elseif self.clock - p.started > 1 then
                trace("TIMEOUT", self.entry and self.entry.option)
                if p.cancel then
                    p.cancel()
                end
                self.pending = nil
                if self.entry then
                    self.entry.error = "NO RESPONSE"
                else
                    self.status = "NO RESPONSE"
                end
            end
        end
        self:ap_off_update()
        put("F22_UFC_VISIBLE", self.page ~= "" and 1 or 0)
        put("F22_UFC_SELECTED", self.entry and self.entry.option or 0)
        put("F22_UFC_PAGE", self.page)
        local title = self.page == "AP" and "AP"
            or self.page == "NAV" and "T-ILS"
            or self.page == "STPT" and "EDIT WPT"
            or self.page == "PP" and "PP EDIT"
            or self.page == "TIME" and "UTC MANUAL"
            or self.page == "IFF" and "IFF XPDR 1/3"
            or self.page == "IFF MODES" and "IFF MODES 2/3"
            or self.page == "IFFI" and "IFFI 3/3"
            or self.page == "MARK/TIME" and "MARKPOINT/TIME"
            or self.page == "COM3" and "COM3 RX MON"
            or self.page == 'LANDING ESTIMATE' and 'LANDING EST'
            or self.page == 'PROCEDURE CONTROL' and 'ACTIVE APPROACH'
            or self.page == 'PROCEDURE REVIEW' and 'APPROACH REVIEW'
            or self.page
        local rows = presentation:rows(self)
        put_text(
            "F22_UFC_SCRATCH",
            self.entry and (self.entry.buffer ~= "" and self.entry.buffer .. "_" or "_")
                or (self.status ~= "" and self.status or title)
        )
        for i = 1, 5 do
            local label = rows[i] and rows[i].label or ""
            if self.entry and self.entry.option == i and self.entry.error ~= "" then
                label = label .. " ! " .. self.entry.error
            end
            put_text(row_keys[i], label)
        end
    end
    s:update(0)
    return s
end
return M
