-- luacheck: globals DCS Export log net
-- TEMP VERIFY(06-IRCM): DCS GUI hook. Logs, for every IR missile fired in the
-- mission (player or AI), what its seeker is tracking every 0.25 s and when it
-- changes, plus the player's own flare/chaff count changes. Install by copying
-- to Saved Games/DCS/Scripts/Hooks; remove after the flare investigation.
-- Lines appear in dcs.log tagged "F22_VERIFY 06-IRCM".
local callbacks = {}

-- Runs inside the mission scripting environment.
local mission_code = [==[
if F22_IRCM_WATCH then return end
F22_IRCM_WATCH = true
local tracked = {}
local function label(obj)
    if not obj then return 'none' end
    local ok, name = pcall(function() return obj:getTypeName() end)
    local okc, cat = pcall(function() return Object.getCategory(obj) end)
    local okp, player = pcall(function() return obj.getPlayerName and obj:getPlayerName() end)
    return string.format('%s[cat=%s%s]', ok and tostring(name) or '?', okc and tostring(cat) or '?',
        okp and player and ',player' or '')
end
local function log_line(text) env.info('F22_VERIFY 06-IRCM ' .. text) end
local function poll(_, now)
    for weapon, rec in pairs(tracked) do
        if not weapon:isExist() then
            log_line(string.format('end id=%d t=%.2f last=%s', rec.id, now - rec.t0, rec.target))
            tracked[weapon] = nil
        else
            local ok, target = pcall(function() return weapon:getTarget() end)
            local name = ok and label(target) or 'error'
            if name ~= rec.target then
                local p = weapon:getPoint()
                log_line(string.format('switch id=%d t=%.2f from=%s to=%s alt=%.0f', rec.id, now - rec.t0,
                    rec.target, name, p and p.y or -1))
                rec.target = name
            end
        end
    end
    return now + 0.25
end
local next_id = 0
world.addEventHandler({onEvent = function(_, e)
    if e.id == world.event.S_EVENT_SHOT and e.weapon then
        local ok, desc = pcall(function() return e.weapon:getDesc() end)
        if not ok or not desc or desc.guidance ~= Weapon.GuidanceType.IR then return end
        next_id = next_id + 1
        local okt, target = pcall(function() return e.weapon:getTarget() end)
        local first = okt and label(target) or 'error'
        tracked[e.weapon] = {id = next_id, t0 = timer.getTime(), target = first}
        log_line(string.format('shot id=%d weapon=%s shooter=%s target=%s', next_id,
            tostring(desc.typeName), label(e.initiator), first))
    elseif e.id == world.event.S_EVENT_HIT and e.weapon then
        for weapon, rec in pairs(tracked) do
            if weapon == e.weapon then log_line(string.format('hit id=%d target=%s', rec.id, label(e.target))) end
        end
    end
end})
timer.scheduleFunction(poll, nil, timer.getTime() + 0.25)
log_line('watch installed')
]==]

local installed, last_snares = false, nil
local function snares()
    if not Export or not Export.LoGetSnares then return nil end
    local ok, s = pcall(Export.LoGetSnares)
    return ok and type(s) == 'table' and s or nil
end
function callbacks.onSimulationStart()
    installed, last_snares = false, nil
end
function callbacks.onSimulationFrame()
    if not installed then
        local ok, err = pcall(net.dostring_in, 'mission', 'a_do_script(' .. string.format('%q', mission_code) .. ')')
        installed = true
        log.write('F22_VERIFY', log.INFO, '06-IRCM inject ok=' .. tostring(ok) .. ' ' .. tostring(err))
    end
    local s = snares()
    if s and (not last_snares or s.flare ~= last_snares.flare or s.chaff ~= last_snares.chaff) then
        log.write('F22_VERIFY', log.INFO, string.format('06-IRCM player snares flare=%s chaff=%s t=%.2f',
            tostring(s.flare), tostring(s.chaff), DCS.getModelTime() or -1))
        last_snares = {flare = s.flare, chaff = s.chaff}
    end
end
DCS.setUserCallbacks(callbacks)
