-- luacheck: globals DCS Export log me_db
-- GPL-3.0-or-later. Mission-known sites; live updates only when object export is allowed.
local lfs = require('lfs')
local base = lfs.writedir() .. 'Mods/aircraft/F-22A/Cockpit/Scripts/'
local ok, plan = pcall(dofile, base .. 'Systems/Planned_Threat_Data.lua')
if not ok then log.write('F22_PLAN', log.ERROR, tostring(plan)); return end
local live_ok, live = pcall(dofile, base .. 'Systems/Live_Threat_Data.lua')
if not live_ok then log.write('F22_PLAN', log.ERROR, tostring(live)); return end
local roster_ok, roster = pcall(dofile, base .. 'Systems/Flight_Roster.lua')
if not roster_ok then log.write('F22_PLAN', log.ERROR, tostring(roster)); return end
local chunk, reason = loadfile(base .. 'devices.lua')
if not chunk then log.write('F22_PLAN', log.ERROR, tostring(reason)); return end
local env = setmetatable({}, {__index=_G})
setfenv(chunk, env)
local loaded, failure = pcall(chunk)
if not loaded then log.write('F22_PLAN', log.ERROR, tostring(failure)); return end
local device_id = env.devices.PLANNED_THREAT_SYSTEM
if type(device_id) ~= 'number' then return end
local callbacks, records = {}, nil
local identity, side, last, next_send, logged = nil, nil, -1, 0, false
local overflow = false
local last_members, next_members_log = nil, 0
-- Own flight: mission group of the player's aircraft, position = order in the group.
local flight, flight_own, flight_logged = nil, nil, nil
local fields = {'n','e','radius','heading','a','b'}
local function runtime_id(id) return DCS.getUnitProperty(id, DCS.UNIT_RUNTIME_ID) end
local function object(id) return Export.LoGetObjectById(id) end
local function reset()
    last_members, next_members_log = nil, 0
    flight, flight_own, flight_logged = nil, nil, nil
    records, identity, side, last, next_send, logged = nil, nil, nil, -1, 0, false
end
local function send(device, list, limited)
    device:SetCommand(11280, limited and -1 or 1)
    for i = 1, #list do
        local r = list[i]
        device:SetCommand(11281, r.id)
        for j = 1, 6 do device:SetCommand(11281+j, r[fields[j]]) end
        device:SetCommand(11288, r.id)
    end
    device:SetCommand(11289, #list)
end
local function send_flight(device, own_id, coalition)
    if not DCS.UNIT_RUNTIME_ID then return end
    if not flight then
        local mission = DCS.getCurrentMission()
        if type(mission) ~= 'table' then return end
        flight, flight_own = roster.members(mission.mission or mission, coalition, function(unit)
            return unit.unitId ~= nil and tonumber(runtime_id(unit.unitId)) == own_id
        end)
        if not flight then return end
    end
    local rows = {}
    for i = 1, #flight do
        local id = tonumber(runtime_id(flight[i].unit))
        if id and id > 0 and id % 1 == 0 then rows[#rows + 1] = {id = id, position = flight[i].position} end
    end
    roster.send(device, flight_own, rows)
    local signature = flight_own .. ':' .. #rows
    if signature ~= flight_logged then
        log.write('F22_PLAN', log.INFO, string.format('flight roster own=%d members=%d', flight_own, #rows))
        flight_logged = signature
    end
end
local function step(now)
    if not Export or not Export.LoGetSelfData or not Export.GetDevice then return end
    if Export.LoIsOwnshipExportAllowed and not Export.LoIsOwnshipExportAllowed() then return end
    local own = Export.LoGetSelfData()
    if not own or (own.Name ~= 'F-22A' and own.Name ~= 'F-22') then reset(); return end
    local device = Export.GetDevice(device_id)
    if not device then return end
    local id = Export.LoGetPlayerPlaneId()
    local coalition = own.CoalitionID
    if coalition ~= 1 and coalition ~= 2 then
        local name = DCS.getUnitProperty(id, DCS.UNIT_COALITION)
        coalition = name == 'red' and 1 or name == 'blue' and 2 or nil
    end
    if id ~= identity or coalition ~= side then
        device:SetCommand(11280, 0)
        records, identity, side, logged = nil, id, coalition, false
        last_members, next_members_log = nil, 0
        device:SetCommand(roster.first_command, 0)
        flight, flight_own, flight_logged = nil, nil, nil
    end
    if not coalition then return end
    -- Independent of the threat list below, which needs the mission editor database.
    local flight_sent, flight_error = pcall(send_flight, device, tonumber(id), coalition)
    if not flight_sent and flight_logged ~= flight_error then
        log.write('F22_PLAN', log.ERROR, 'flight roster: ' .. tostring(flight_error))
        flight_logged = flight_error
    end
    if not records then
        local mission = DCS.getCurrentMission()
        if type(mission) ~= 'table' then return end
        mission = mission.mission or mission
        if type(mission.coalition) ~= 'table' or not me_db or type(me_db.unit_by_type) ~= 'table' then return end
        records, overflow = plan.collect(mission, me_db.unit_by_type, coalition)
    end
    local dynamic = Export.LoIsObjectExportAllowed and Export.LoIsObjectExportAllowed()
        and Export.LoGetObjectById and DCS.UNIT_RUNTIME_ID
    local displayed, live_limit = records, false
    if dynamic then displayed, live_limit = live.refresh(records, runtime_id, object) end
    send(device, displayed, overflow or live_limit)
    local members = {}
    for i = 1, math.min(32, #displayed) do members[i] = tostring(displayed[i].id) end
    local signature = table.concat(members, ',')
    if not logged or signature ~= last_members and now >= next_members_log then
        local message = 'mission sites=%d displayed=%d dynamic=%s coalition=%d limited=%s time=%.2f members=%s'
        log.write('F22_PLAN', log.INFO, string.format(message,
            #records, #displayed, tostring(not not dynamic), coalition,
            tostring(overflow or live_limit), now, signature))
        logged, last_members, next_members_log = true, signature, now+5
    end
end
function callbacks.onSimulationStart() reset() end
function callbacks.onSimulationStop() reset() end
function callbacks.onSimulationFrame()
    local now = DCS.getModelTime()
    if not plan.finite(now) then return end
    if now < last then reset() end
    last = now
    if now < next_send then return end
    next_send = now+1
    local success, error_message = pcall(step, now)
    if not success then
        records = nil
        if not logged then
            log.write('F22_PLAN', log.ERROR, tostring(error_message))
            logged = true
        end
    end
end
DCS.setUserCallbacks(callbacks)
